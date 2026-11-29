import Foundation

final class PendingExternalOpenURLs: @unchecked Sendable {
    static let shared = PendingExternalOpenURLs()

    private let lock = NSLock()
    private var urls: [URL] = []

    func enqueue(_ url: URL) {
        lock.withLock {
            guard !urls.contains(url) else { return }
            urls.append(url)
        }
    }

    func drain() -> [URL] {
        lock.withLock {
            defer { urls.removeAll() }
            return urls
        }
    }

    func remove(_ url: URL) {
        lock.withLock {
            urls.removeAll { $0 == url }
        }
    }
}
