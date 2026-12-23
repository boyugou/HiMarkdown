import Foundation

/// Tracks recently opened workspace folders for the folder browser's "Recent
/// Folders" menu, with user pinning.
///
/// Mirrors ``RecentDocumentsStore`` (ordered, deduped by normalized path,
/// capped, existence-filtered on read, posts a change notification) and adds a
/// separate **pinned** set: pinned folders always appear first, in pin order,
/// and are never evicted by the recents cap. Reads drop paths whose folder no
/// longer exists so the menu never offers stale entries, while the persisted
/// lists are left intact (an unmounted volume reappears later).
public final class RecentFoldersStore: @unchecked Sendable {
    public static let shared = RecentFoldersStore()
    public static let didChangeNotification = Notification.Name("RecentFoldersStoreDidChange")
    public static let recentsKey = "HiMarkdownRecentFolderPaths"
    public static let pinnedKey = "HiMarkdownPinnedFolderPaths"
    public static let maxEntries = 10

    private let userDefaults: UserDefaults
    private let folderExists: (String) -> Bool
    private let notificationCenter: NotificationCenter
    private let lock = NSLock()

    public init(
        userDefaults: UserDefaults = .standard,
        folderExists: @escaping (String) -> Bool = { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        },
        notificationCenter: NotificationCenter = .default
    ) {
        self.userDefaults = userDefaults
        self.folderExists = folderExists
        self.notificationCenter = notificationCenter
    }

    /// Pinned folders (in pin order) followed by recents (most-recent-first,
    /// excluding pinned), each filtered to those still present on disk.
    public var folders: [URL] {
        menuEntries().map(\.url)
    }

    func menuEntries() -> [RecentFolderMenuEntry] {
        let (recents, pinned) = snapshot()
        let pinnedSet = Set(pinned)
        let ordered = pinned + recents.filter { !pinnedSet.contains($0) }
        return ordered.compactMap { path in
            guard !Task.isCancelled, folderExists(path) else { return nil }
            return RecentFolderMenuEntry(
                url: URL(fileURLWithPath: path, isDirectory: true), isPinned: pinnedSet.contains(path)
            )
        }
    }

    public func isPinned(_ url: URL) -> Bool {
        snapshot().pinned.contains(Self.normalize(url).path)
    }

    /// Promotes `url` to the front of the recents list (deduped, capped).
    public func record(_ url: URL) {
        let path = Self.normalize(url).path
        lock.lock()
        var recents = recentsUnsafe()
        recents.removeAll { $0 == path }
        recents.insert(path, at: 0)
        if recents.count > Self.maxEntries { recents = Array(recents.prefix(Self.maxEntries)) }
        userDefaults.set(recents, forKey: Self.recentsKey)
        lock.unlock()
        postDidChangeNotification()
    }

    /// Toggles whether `url` is pinned. Only the pin set changes; callers pin
    /// the folder currently open in the browser, which `open` has already
    /// recorded as recent, so a pinned folder always also exists in recents.
    public func togglePin(_ url: URL) {
        let path = Self.normalize(url).path
        lock.lock()
        var pinned = pinnedUnsafe()
        if let index = pinned.firstIndex(of: path) {
            pinned.remove(at: index)
        } else {
            pinned.append(path)
        }
        userDefaults.set(pinned, forKey: Self.pinnedKey)
        lock.unlock()
        postDidChangeNotification()
    }

    /// Renamed and moved folders stay in both lists.
    func follow(_ moves: [FileMove]) {
        lock.lock()
        let old = (recentsUnsafe(), pinnedUnsafe())
        let new = (moves.newPaths(for: old.0), moves.newPaths(for: old.1))
        if new != old {
            userDefaults.set(new.0, forKey: Self.recentsKey)
            userDefaults.set(new.1, forKey: Self.pinnedKey)
        }
        lock.unlock()
        if new != old { postDidChangeNotification() }
    }

    private func snapshot() -> (recents: [String], pinned: [String]) {
        lock.lock()
        defer { lock.unlock() }
        return (recentsUnsafe(), pinnedUnsafe())
    }

    private func recentsUnsafe() -> [String] {
        userDefaults.array(forKey: Self.recentsKey) as? [String] ?? []
    }

    private func pinnedUnsafe() -> [String] {
        userDefaults.array(forKey: Self.pinnedKey) as? [String] ?? []
    }

    private func postDidChangeNotification() {
        if Thread.isMainThread {
            notificationCenter.post(name: Self.didChangeNotification, object: self)
        } else {
            DispatchQueue.main.async { [notificationCenter] in
                notificationCenter.post(name: Self.didChangeNotification, object: self)
            }
        }
    }

    private static func normalize(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}

struct RecentFolderMenuEntry: Identifiable, Sendable {
    let url: URL
    let isPinned: Bool

    var id: URL { url }
}
