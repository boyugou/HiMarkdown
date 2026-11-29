import Foundation
import MarkdownCore

/// Pure logic for emoji-shortcode autocompletion: detecting whether the caret
/// sits just after a `:name` shortcode-in-progress and filtering the shortcode
/// table by the typed prefix. The AppKit wiring in `MarkdownTextView` calls in,
/// so the rules stay unit-testable without a live text view.
public enum EmojiShortcodeCompletion {
    /// Characters allowed inside a shortcode name (`:+1:`, `:e-mail:`, …).
    private static func isShortcodeChar(_ c: unichar) -> Bool {
        (c >= 0x61 && c <= 0x7A) // a-z
            || (c >= 0x41 && c <= 0x5A) // A-Z
            || (c >= 0x30 && c <= 0x39) // 0-9
            || c == 0x5F // _
            || c == 0x2B // +
            || c == 0x2D // -
    }

    private static func isAlphanumeric(_ c: unichar) -> Bool {
        (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39)
    }

    /// When the caret sits right after a `:name`-in-progress (an opening colon
    /// followed by shortcode characters, with no closing colon yet), returns the
    /// range spanning the colon through the caret and the typed name prefix.
    /// Returns `nil` otherwise — including when the colon is preceded by an
    /// alphanumeric (so `10:30`, `key:value`, `http://` don't trigger).
    public static func context(in text: String, caretLocation: Int) -> (range: NSRange, prefix: String)? {
        let ns = text as NSString
        guard caretLocation >= 1, caretLocation <= ns.length else { return nil }

        var start = caretLocation
        while start > 0, isShortcodeChar(ns.character(at: start - 1)) {
            start -= 1
        }
        // The character just before the name run must be the opening colon.
        guard start > 0, ns.character(at: start - 1) == 0x3A /* : */ else { return nil }
        let colon = start - 1
        // The colon itself must be at a boundary, not glued to a preceding word.
        if colon > 0, isAlphanumeric(ns.character(at: colon - 1)) { return nil }

        let prefix = ns.substring(with: NSRange(location: start, length: caretLocation - start))
        return (NSRange(location: colon, length: caretLocation - colon), prefix)
    }

    /// `:name:` completions whose shortcode starts with `prefix`
    /// (case-insensitive), sorted and capped. An empty prefix returns none, so
    /// a bare `:` doesn't dump the entire emoji table.
    public static func matches(forPrefix prefix: String, limit: Int = 50) -> [String] {
        let lowered = prefix.lowercased()
        guard !lowered.isEmpty else { return [] }
        return EmojiShortcodes.all.keys
            .filter { $0.hasPrefix(lowered) }
            .sorted()
            .prefix(limit)
            .map { ":\($0):" }
    }
}
