import Foundation
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Whether an unordered-list block's marker is *committed* — followed
    /// immediately by a space or tab (`- `). A bare marker (`-` at end of line,
    /// no following space) is not yet committed: the editor renders it as plain
    /// text so typing `-` shows a literal dash and lets the user continue to
    /// `---`, `-5`, etc., until the space that commits the bullet is typed.
    ///
    /// CommonMark still treats a lone `-` as an empty list item on export; this
    /// gate is a live-editing affordance, not a parse change.
    func unorderedMarkerIsCommitted(_ block: MarkdownBlock, source: String) -> Bool {
        guard let markup = block.markupRange, markup.location != NSNotFound, markup.length > 0 else {
            return false
        }
        let ns = source as NSString
        guard NSMaxRange(markup) <= ns.length else { return false }

        // Skip leading indentation to reach the marker character.
        var index = markup.location
        let end = NSMaxRange(markup)
        while index < end {
            let character = ns.character(at: index)
            if character == 0x20 || character == 0x09 { index += 1 } else { break }
        }
        guard index < end else { return false }

        // The committing whitespace sits immediately after the marker character.
        let afterMarker = index + 1
        guard afterMarker < ns.length else { return false }
        let character = ns.character(at: afterMarker)
        return character == 0x20 || character == 0x09
    }
}
