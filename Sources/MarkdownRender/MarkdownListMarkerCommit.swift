import Foundation
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Whether the trailing separator space has committed a list marker in
    /// the editor. A bare `-` or `1.` can still become a rule, a negative number,
    /// a decimal, or a list. Keep the prose layout until the user types a
    /// separating space or tab.
    ///
    /// CommonMark still treats a lone `-` as an empty list item on export; this
    /// gate is a live-editing affordance, not a parse change.
    func listMarkerIsCommitted(_ block: MarkdownBlock, source: NSString) -> Bool {
        guard let markup = block.markupRange, markup.location != NSNotFound, markup.length > 0 else {
            return false
        }
        guard NSMaxRange(markup) <= source.length else { return false }

        let character = source.character(at: NSMaxRange(markup) - 1)
        return character == 0x20 || character == 0x09
    }
}
