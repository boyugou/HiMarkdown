import Foundation
import MarkdownCore

public extension MarkdownBlockquote {
    /// Draw from the rendered marker state so the text and rail cannot commit
    /// on different frames. An alert draws its own innermost accent.
    static func railDepth(for block: MarkdownBlock, in storage: NSAttributedString, source: NSString) -> Int {
        switch block.kind {
        case .quote:
            let marker = markerRun(atLineStart: block.sourceRange.location, in: source)
            if marker.isEmpty(on: block) {
                guard marker.range.location < storage.length,
                      storage
                          .attribute(.hiMarkdownFrozenBlockMarkup, at: marker.range.location, effectiveRange: nil) != nil
                else {
                    return 0
                }
            }
            return marker.depth
        case .alert:
            return max(0, markerRun(atLineStart: block.sourceRange.location, in: source).depth - 1)
        default:
            return 0
        }
    }
}
