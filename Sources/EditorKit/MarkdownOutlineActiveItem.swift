import Foundation
import MarkdownCore

/// Maps a caret location to the outline item whose section currently contains it.
///
/// A heading's section spans from its own start up to (but not including) the
/// next heading's start, so the active item is the last heading whose
/// `sourceRange.location` is at or before the caret. Items are assumed to be in
/// source order, as produced by `MarkdownOutline.items(for:)`.
public enum MarkdownOutlineActiveItem {
    /// Returns the index of the outline item whose section contains
    /// `caretLocation`: the last heading whose `sourceRange.location <= caretLocation`.
    /// Returns `nil` when there are no headings or the caret precedes the first
    /// heading.
    public static func activeItemIndex(items: [MarkdownOutlineItem], caretLocation: Int) -> Int? {
        guard !items.isEmpty, items[0].sourceRange.location <= caretLocation else {
            return nil
        }

        var low = 0
        var high = items.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if items[mid].sourceRange.location <= caretLocation {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }
}
