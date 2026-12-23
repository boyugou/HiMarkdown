import Foundation

/// A file or folder outside the app's own folder, such as one in iCloud Drive. The
/// person chose it in the system's file picker or opened it from another app, and
/// a bookmark keeps that permission across launches.
struct OutsideLocation: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let isFolder: Bool
    /// Where it was last seen. The bookmark finds it again after a move.
    fileprivate(set) var url: URL
    fileprivate(set) var bookmark: Data
}

/// The outside files and folders the app may open in place. Files are the most
/// recently opened ones; folders stay until they are removed from the list.
@MainActor
final class OutsideLocations {
    static let shared = OutsideLocations(defaults: .standard)
    static let didChange = Notification.Name("himarkdown.outsideLocationsDidChange")

    private static let key = "himarkdown.outsideLocations"
    private static let fileLimit = 10

    private(set) var all: [OutsideLocation]
    private let defaults: UserDefaults
    /// Locations whose permission is in use. It is held until the app ends, even after
    /// the location left the list, because the document may still be open somewhere.
    private var accessible: [OutsideLocation.ID: URL] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(
            [OutsideLocation].self,
            from: $0
        ) }
        all = stored ?? []
    }

    var folders: [OutsideLocation] { all.filter(\.isFolder) }
    var files: [OutsideLocation] { all.filter { !$0.isFolder } }

    /// Remembers a file or folder that the system just gave permission for, and
    /// returns the location through which it is open from now on.
    @discardableResult
    func add(_ url: URL) throws -> OutsideLocation {
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let isFolder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false
            let bookmark = try url.bookmarkData()
            let known = all.firstIndex { $0.isFolder == isFolder && $0.url.isSameFile(as: url) }
            let location = OutsideLocation(
                id: known.map { all[$0].id } ?? UUID(), isFolder: isFolder, url: url, bookmark: bookmark
            )
            if let known { all.remove(at: known) }
            all.insert(location, at: 0)
            accessible[location.id] = url
            for surplus in files.dropFirst(Self.fileLimit) { forget(surplus) }
            save()
            return location
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    /// Takes the location off the list. The file or folder itself is not touched.
    func remove(_ location: OutsideLocation) {
        forget(location)
        save()
    }

    /// The location's present place, with permission to use it. A provider that has
    /// to be asked can take a moment, so this never blocks the main thread.
    ///
    /// The bookmark follows a deleted file into the trash. Writing there would be lost
    /// when the trash is emptied, so such a location counts as missing until it is back.
    func url(of location: OutsideLocation) async throws -> URL {
        let known = accessible[location.id], bookmark = location.bookmark
        let found = try await Task.detached(priority: .userInitiated) { () -> (url: URL, renewed: Data?)? in
            // It may have been moved or renamed since it was first used.
            if let known, FileManager.default.fileExists(atPath: known.path) { return nil }
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
            guard !url.isInTrash else { throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: url]) }
            _ = url.startAccessingSecurityScopedResource()
            return (url, isStale ? try? url.bookmarkData() : nil)
        }.value
        guard let found else { return known ?? location.url }
        guard accessible[location.id] == known, let index = all.firstIndex(where: { $0.id == location.id }) else {
            found.url.stopAccessingSecurityScopedResource()
            if let url = accessible[location.id] { return url }
            throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: location.url])
        }
        accessible[location.id] = found.url
        let moved = !all[index].url.isSameFile(as: found.url)
        if moved || found.renewed != nil {
            all[index].url = found.url
            if let renewed = found.renewed { all[index].bookmark = renewed }
            save()
        }
        return found.url
    }

    /// The location that gives access to `url`: the file itself or a folder around it.
    func location(containing url: URL) -> OutsideLocation? {
        all.first { $0.isFolder ? url.path(inside: $0.url) != nil : $0.url.isSameFile(as: url) }
    }

    func file(at url: URL) -> OutsideLocation? { files.first { $0.url.isSameFile(as: url) } }

    /// An open file was moved or renamed. The old bookmark would not find it any more
    /// once the file has been written again.
    func fileDidMove(from old: URL, to new: URL) {
        guard let index = all.firstIndex(where: { !$0.isFolder && $0.url.isSameFile(as: old) }) else { return }
        all[index].url = new
        if let bookmark = try? new.bookmarkData() { all[index].bookmark = bookmark }
        accessible[all[index].id] = new
        save()
    }

    private func forget(_ location: OutsideLocation) {
        all.removeAll { $0.id == location.id }
        accessible[location.id] = nil
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(all), forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

extension URL {
    /// The system spells one place in several ways, such as with and without `/private`.
    private var comparablePath: [String] { resolvingSymlinksInPath().standardizedFileURL.pathComponents }

    func isSameFile(as other: URL) -> Bool { comparablePath == other.comparablePath }

    /// Deleting in the Files app moves a file into a folder that empties itself later.
    var isInTrash: Bool { pathComponents.contains(".Trash") }

    /// The components that lead from `folder` to this place, or nil when it is
    /// somewhere else. Empty for the folder itself.
    func path(inside folder: URL) -> [String]? {
        let base = folder.comparablePath, path = comparablePath
        return path.starts(with: base) ? Array(path.dropFirst(base.count)) : nil
    }
}

/// Names a document across launches. The folder of the app gets a new path with
/// every update, and an outside file can be moved, so a path is not enough.
@MainActor
enum DocumentReference {
    private static let ownFolder = "my-files"

    static func string(for url: URL, in locations: OutsideLocations = .shared) -> String? {
        if let path = url.path(inside: MyFilesStore.documentsRoot) {
            return ([ownFolder] + path).joined(separator: "/")
        }
        guard let location = locations.location(containing: url), let path = url.path(inside: location.url) else {
            return nil
        }
        return ([location.id.uuidString] + path).joined(separator: "/")
    }

    /// The document in the app's own folder that `reference` names, if it is there.
    static func ownDocument(_ reference: String) -> URL? {
        let parts = reference.split(separator: "/").map(String.init)
        guard parts.first == ownFolder, parts.count > 1 else { return nil }
        let url = parts.dropFirst().reduce(MyFilesStore.documentsRoot) { $0.appendingPathComponent($1) }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func mayBeOutside(_ reference: String, in locations: OutsideLocations = .shared) -> Bool {
        let id = reference.split(separator: "/").first.flatMap { UUID(uuidString: String($0)) }
        return locations.all.contains { $0.id == id }
    }

    static func outsideDocument(_ reference: String, in locations: OutsideLocations = .shared) async -> URL? {
        let parts = reference.split(separator: "/").map(String.init)
        guard let id = parts.first.flatMap(UUID.init(uuidString:)),
              let location = locations.all.first(where: { $0.id == id }),
              let base = try? await locations.url(of: location) else { return nil }
        return parts.dropFirst().reduce(base) { $0.appendingPathComponent($1) }
    }
}
