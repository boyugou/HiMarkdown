import Foundation
import PlatformKit
import MarkdownCore

/// The single owner of the leading-indentation math that drives list nesting.
///
/// A Markdown list item's nesting level is its leading whitespace divided by two
/// (two columns per level). The editor's bullet glyphs and paragraph indents and
/// the HTML / RTF / DOCX exporters all derive depth this way; routing them
/// through one helper keeps the invariant from drifting between renderers.
public enum MarkdownListIndent {
    /// Number of leading space/tab characters within `range` of `source`. Counts
    /// UTF-16 units directly (space and tab are each one unit), stopping at the
    /// first non-whitespace unit or the end of the range. Returns 0 for an empty,
    /// `NSNotFound`, or out-of-bounds range.
    public static func leadingWhitespaceColumns(of range: NSRange, in source: NSString) -> Int {
        guard range.location != NSNotFound, NSMaxRange(range) <= source.length else { return 0 }
        var count = 0
        while count < range.length {
            let unit = source.character(at: range.location + count)
            if unit == 0x20 || unit == 0x09 { count += 1 } else { break }
        }
        return count
    }

    /// List-nesting depth for `range`: leading-whitespace columns divided by two.
    /// A top-level item is depth 0. Unclamped, so deeper indentation keeps
    /// stepping in. `nil` (no markup/content range) is depth 0.
    public static func depth(of range: NSRange?, in source: NSString) -> Int {
        guard let range else { return 0 }
        return leadingWhitespaceColumns(of: range, in: source) / 2
    }
}
