import Foundation

/// Text handed in via the macOS Services menu ("New Markdown Document from
/// Selection"), queued the same way `PendingExternalOpenURLs` queues an
/// externally-opened file: the Services callback can fire before any window
/// exists, so the text waits here until a window is available to create a
/// document from it.
///
/// Unlike file URLs, two identical text selections sent separately are both
/// legitimate distinct requests, so `enqueue` does not dedupe and `remove`
/// only deletes the first matching occurrence.
final class PendingServicesText: @unchecked Sendable {
    static let shared = PendingServicesText()

    private let lock = NSLock()
    private var texts: [String] = []

    func enqueue(_ text: String) {
        lock.withLock {
            texts.append(text)
        }
    }

    func drain() -> [String] {
        lock.withLock {
            defer { texts.removeAll() }
            return texts
        }
    }

    func remove(_ text: String) {
        lock.withLock {
            if let index = texts.firstIndex(of: text) {
                texts.remove(at: index)
            }
        }
    }
}
