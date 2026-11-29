import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    func applySpellCheckExclusions(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        restrictedTo: NSRange? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil,
        sourceOrderedSpanIndex: MarkdownSourceRangeIndex? = nil
    ) {
        let fullRange = NSRange(location: 0, length: attributed.length)
        for range in MarkdownSpellCheckExclusion.ranges(
            in: document,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: sourceOrderedBlocks,
            sourceOrderedSpans: sourceOrderedSpans,
            sourceOrderedBlockIndex: sourceOrderedBlockIndex,
            sourceOrderedSpanIndex: sourceOrderedSpanIndex
        ) {
            let clampedRange = NSIntersectionRange(range, fullRange)
            guard clampedRange.length > 0 else {
                continue
            }
            if let restrictedTo, !MarkdownRenderRange.intersects(clampedRange, restrictedTo) { continue }
            #if canImport(AppKit)
            // AppKit's continuous spell checker reads `.spellingState`; setting it
            // to 0 suppresses the red underline on code/math ranges. iOS has no
            // equivalent text attribute — the UITextView editor excludes these
            // ranges through its own spell-check configuration instead.
            attributed.addAttribute(.spellingState, value: 0, range: clampedRange)
            #endif
        }
    }
}
