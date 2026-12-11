import Foundation

final class PendingExternalOpenURLs: @unchecked Sendable {
    static let shared = PendingExternalOpenURLs()

    private let lock = NSLock()
    private var urls: [URL] = []

    var hasPendingFiles: Bool { lock.withLock { !urls.isEmpty } }

    func submit(_ requested: [URL]) {
        guard !requested.isEmpty else { return }
        enqueue(requested)
        // The receiving window atomically drains the queue. An event delivered
        // before a window is ready stays available for its startup task.
        NotificationCenter.default.post(name: .openHiMarkdownExternalFiles, object: self)
    }

    func enqueue(_ requested: [URL]) {
        lock.withLock {
            urls.append(contentsOf: requested)
        }
    }

    func drain() -> [URL] {
        lock.withLock {
            defer { urls.removeAll() }
            // Keep the last occurrence so a second request for a file can
            // still determine the active tab when the window first appears.
            var seen: Set<URL> = []
            return Array(urls.reversed().filter { seen.insert($0.standardizedFileURL).inserted }.reversed())
        }
    }
}
