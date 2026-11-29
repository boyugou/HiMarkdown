import Foundation

/// A one-shot registry of "after this file opens, scroll to this range"
/// requests, keyed by file path.
///
/// Opening a file from Find in Folder may create the editor's view fresh, so a
/// scroll notification posted right after opening can arrive before any view
/// exists to handle it. Instead the requester records the target range here and
/// the editor consumes it the moment it sets up (or updates) for that document
/// — deterministic, with no timing guess. `consume` clears the entry so the
/// reveal fires exactly once.
final class WorkspaceRevealStore: @unchecked Sendable {
    static let shared = WorkspaceRevealStore()

    private let lock = NSLock()
    private var pendingByPath: [String: NSRange] = [:]

    /// Records a pending reveal range for `url`, replacing any prior request.
    func request(_ range: NSRange, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        pendingByPath[url.standardizedFileURL.path] = range
    }

    /// Returns and clears the pending reveal range for `url`, or `nil` when none
    /// is queued.
    func consume(for url: URL?) -> NSRange? {
        guard let url else { return nil }
        lock.lock(); defer { lock.unlock() }
        return pendingByPath.removeValue(forKey: url.standardizedFileURL.path)
    }
}
