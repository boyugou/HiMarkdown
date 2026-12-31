import Foundation
import MarkdownCore

extension MarkupVisibilityPolicy {
    /// An auto-paired closing bracket can complete the parse while the caret
    /// is still between the brackets. The next key could also start a link.
    /// A selection inside the marker is still editing it.
    func isWritingCheckbox(_ task: MarkdownTaskListMarker) -> Bool {
        let start = task.checkboxRange.location
        let end = NSMaxRange(task.checkboxRange)
        return task.contentRange.location == end && activeRanges.contains { range in
            range.location >= start && NSMaxRange(range) > start && NSMaxRange(range) <= end
        }
    }

    func listPresentation(for block: MarkdownBlock, in source: NSString) -> MarkdownBlock {
        guard case .taskListItem(_, let ordered) = block.kind, block.contentRange.length == 0,
              let task = MarkdownTaskListMarker(in: source, line: block.sourceRange),
              isWritingCheckbox(task) else { return block }
        return MarkdownBlock(
            kind: ordered ? .orderedListItem : .unorderedListItem, sourceRange: block.sourceRange,
            markupRange: task.list.prefixRange, contentRange: task.checkboxRange
        )
    }
}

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
