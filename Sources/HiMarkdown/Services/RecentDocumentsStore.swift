import Foundation

/// Tracks the user's recently opened documents for the File > Open Recent menu.
///
/// Persists an ordered list of file paths (most recent first) in the supplied
/// `UserDefaults` under ``RecentDocumentsStore/storageKey``. The list is
/// deduped by normalized path and capped at ``RecentDocumentsStore/maxEntries``
/// entries; recording an existing entry promotes it to the front.
///
/// Reads filter out paths whose underlying file no longer exists on disk so
/// the menu never offers stale entries, but the persisted list is left intact
/// (a temporarily unmounted volume reappears later without losing history).
///
/// Posts ``RecentDocumentsStore/didChangeNotification`` on the main thread
/// after any mutation so SwiftUI menus and other observers can rebuild.
public final class RecentDocumentsStore: @unchecked Sendable {
    public static let shared = RecentDocumentsStore()
    public static let didChangeNotification = Notification.Name("RecentDocumentsStoreDidChange")
    public static let storageKey = "HiMarkdownRecentDocumentPaths"
    public static let maxEntries = 10

    private let userDefaults: UserDefaults
    private let fileExists: (String) -> Bool
    private let notificationCenter: NotificationCenter
    private let lock = NSLock()

    /// Designated initializer.
    ///
    /// - Parameters:
    ///   - userDefaults: Backing defaults store. Tests should pass a clean
    ///     isolated suite to avoid touching the user's standard domain.
    ///   - fileExists: Predicate used to filter out broken paths when reading
    ///     ``urls``. Injectable for tests; defaults to
    ///     `FileManager.default.fileExists(atPath:)`.
    ///   - notificationCenter: Center used to broadcast
    ///     ``didChangeNotification``. Defaults to `.default`.
    public init(
        userDefaults: UserDefaults = .standard,
        fileExists: @escaping (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        notificationCenter: NotificationCenter = .default
    ) {
        self.userDefaults = userDefaults
        self.fileExists = fileExists
        self.notificationCenter = notificationCenter
    }

    /// The recorded URLs, most-recent-first, with entries whose files no
    /// longer exist on disk filtered out.
    public var urls: [URL] {
        storedPathsSnapshot()
            .filter(fileExists)
            .map { URL(fileURLWithPath: $0) }
    }

    /// Quick Open already has the folder's files. No need to stat all
    /// recent files, including files on unrelated volumes, to sort that list.
    var pathsForRanking: [String] { storedPathsSnapshot() }

    /// Whether any recent-document history is persisted, including hidden
    /// entries for temporarily unavailable files or unmounted volumes.
    public var hasStoredEntries: Bool {
        !storedPathsSnapshot().isEmpty
    }

    /// Promotes `url` to the front of the recent list, deduping by normalized
    /// path and truncating to ``maxEntries``. Posts ``didChangeNotification``.
    public func record(_ url: URL) {
        recordResolvedPath(Self.normalize(url).path)
    }

    /// Startup already read the file from its resolved bookmark URL.
    func recordResolvedPath(_ normalized: String, promote: Bool = true) {
        lock.lock()
        var paths = storedPathsUnsafe()
        if promote {
            paths.removeAll { $0 == normalized }
            paths.insert(normalized, at: 0)
        } else if !paths.contains(normalized) {
            paths.append(normalized)
        }
        if paths.count > Self.maxEntries {
            paths = Array(paths.prefix(Self.maxEntries))
        }
        userDefaults.set(paths, forKey: Self.storageKey)
        lock.unlock()
        postDidChangeNotification()
    }

    /// Renamed and moved files keep their place in the list.
    func follow(_ moves: [FileMove]) {
        lock.lock()
        let paths = storedPathsUnsafe()
        let followed = moves.newPaths(for: paths)
        if followed != paths { userDefaults.set(followed, forKey: Self.storageKey) }
        lock.unlock()
        if followed != paths { postDidChangeNotification() }
    }

    /// Empties the recent list and posts ``didChangeNotification``.
    public func clear() {
        lock.lock()
        userDefaults.removeObject(forKey: Self.storageKey)
        lock.unlock()
        postDidChangeNotification()
    }

    private func storedPathsSnapshot() -> [String] {
        lock.lock()
        let paths = storedPathsUnsafe()
        lock.unlock()
        return paths
    }

    private func storedPathsUnsafe() -> [String] {
        userDefaults.array(forKey: Self.storageKey) as? [String] ?? []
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
