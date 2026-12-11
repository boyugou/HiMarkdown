import Foundation
import EditorKit

/// Extracts a human-meaningful title from a Markdown document's source text so
/// the Save panel can default to it instead of "Untitled" when the user has
/// already written a heading. It uses the first titled heading in the outline
/// and sanitizes its display text for use as a filename.
///
/// Returns `nil` if no heading is found or the extracted text is empty after
/// sanitization, so the caller can keep its existing fallback.
public enum MarkdownDocumentTitleHeuristic {
    /// Maximum characters in the derived filename; macOS itself allows much
    /// more, but a 60-char cap keeps Save-panel defaults readable.
    private static let maxLength = 60

    // `MarkdownDocument.displayedTitle` (the primary caller) is read several
    // times per keystroke — window title, sidebar tab, toolbar, and their
    // accessibility labels all pull from the same document snapshot — so
    // memoizing the single most recent (source, result) pair turns those
    // redundant whole-document scans into one. Lock-protected rather than
    // actor-isolated: this is a Foundation-only module shared by both the
    // macOS app and iOS Share-as-HTML/PDF, with no single UI-framework actor
    // to pin to.
    private static let memoLock = NSLock()
    nonisolated(unsafe) private static var memoizedSource: String?
    nonisolated(unsafe) private static var memoizedResult: String?

    public static func suggestedTitle(from source: String) -> String? {
        memoLock.lock()
        if memoizedSource == source {
            let result = memoizedResult
            memoLock.unlock()
            return result
        }
        memoLock.unlock()

        let result = MarkdownOutline.firstTitledItem(for: source).flatMap { sanitize($0.title) }

        memoLock.lock()
        memoizedSource = source
        memoizedResult = result
        memoLock.unlock()

        return result
    }

    /// Removes path separators, collapses whitespace, and truncates to
    /// `maxLength` at a word boundary.
    private static func sanitize(_ text: String) -> String? {
        // Replace path-illegal characters with spaces so the result is safe to
        // use as a filename (macOS forbids `/` and `:` in HFS-displayed names).
        let illegal: Set<Character> = ["/", ":", "\\", "\u{0}"]
        var s = String(text.map { illegal.contains($0) ? " " : $0 })

        // Trim leading/trailing whitespace and a leading dot (so the file does
        // not become hidden).
        s = s.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)

        // Collapse internal whitespace runs to a single space.
        s = s.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")

        guard !s.isEmpty else { return nil }

        // Truncate at a word boundary when over the limit.
        if s.count > maxLength {
            let cap = s.index(s.startIndex, offsetBy: maxLength)
            let head = String(s[..<cap])
            if let lastSpace = head.lastIndex(of: " ") {
                s = String(head[..<lastSpace])
            } else {
                s = head
            }
        }

        return s.isEmpty ? nil : s
    }
}
