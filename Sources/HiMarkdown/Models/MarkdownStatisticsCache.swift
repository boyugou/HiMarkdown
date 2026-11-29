import Foundation

/// Memoizes the most recently computed `DocumentStatistics` keyed by exact
/// source text.
///
/// The live status line, the toolbar accessibility label, and the statistics
/// popover all derive their counts from `MarkdownDocument.statistics`, which
/// runs a full parse plus a plain-content extraction. Without memoization each
/// reader re-parses the whole document on every SwiftUI rebuild — several full
/// parses per keystroke. A single last-value entry collapses the readers that
/// share the current text to one parse, and keeps the result across rebuilds
/// that don't change the text.
///
/// Single entry (last-one-wins): switching documents recomputes, which is rare
/// next to the repeated reads of the active document. Thread-safe via a lock so
/// `MarkdownDocument.statistics` stays callable from any actor.
final class MarkdownStatisticsCache: @unchecked Sendable {
    static let shared = MarkdownStatisticsCache()

    private let lock = NSLock()
    private var cachedText: String?
    private var cachedStatistics: DocumentStatistics?

    func statistics(for text: String, compute: (String) -> DocumentStatistics) -> DocumentStatistics {
        lock.lock()
        if cachedText == text, let cachedStatistics {
            lock.unlock()
            return cachedStatistics
        }
        lock.unlock()

        let statistics = compute(text)

        lock.lock()
        cachedText = text
        cachedStatistics = statistics
        lock.unlock()
        return statistics
    }
}
