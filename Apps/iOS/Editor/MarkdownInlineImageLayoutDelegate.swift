import MarkdownRender
import UIKit

/// Grows a display line to fit inline content taller than its text, such as an
/// inline fraction or a linked image preview.
final class MarkdownInlineImageLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<CGRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard let textStorage = layoutManager.textStorage else { return false }
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard charRange.length > 0, NSMaxRange(charRange) <= textStorage.length else { return false }

        guard let metrics = MarkdownInlineContentLineMetrics(
            naturalHeight: lineFragmentRect.pointee.height,
            naturalBaseline: baselineOffset.pointee,
            text: textStorage,
            range: charRange
        ) else { return false }
        lineFragmentRect.pointee.size.height = metrics.height
        lineFragmentUsedRect.pointee.size.height = max(lineFragmentUsedRect.pointee.height, metrics.height)
        baselineOffset.pointee = metrics.baseline
        return true
    }
}
