import UIKit
import MarkdownRender

/// Grows a prose display line to fit taller-than-text inline rendered content —
/// an inline-image glyph (inline math, emoji, ruby) or a linked image preview —
/// so a tall expression such as an inline fraction sits within its own line
/// instead of overflowing onto the neighbouring lines.
///
/// The inline-image-glyph carrier reserves only the image's WIDTH via `.kern`
/// (keeping the body font so ordinary lines stay at the prose rhythm); without
/// this hook a tall image is drawn past the line box and overlaps its
/// neighbours. This mirrors the macOS `MarkdownSpellCheckLayoutDelegate`
/// line-height hook. A block image already reserves its line height via a
/// paragraph style, so the proposed rect is tall enough and this leaves it
/// unchanged.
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

        // An inline-image glyph (math/emoji/ruby) is drawn bottom-anchored at the
        // line fragment's max-Y plus its own baselineOffset, so the line must be
        // tall enough to seat the image's top: `drawSize.height - baselineOffset`
        // (baselineOffset rides negative for a tall expression, adding headroom).
        // The text baseline then follows the image down by the full growth.
        var glyphHeight: CGFloat = 0
        textStorage.enumerateAttribute(.hiMarkdownInlineImageGlyph, in: charRange) { value, _, _ in
            if let glyph = value as? MarkdownInlineImageGlyph {
                glyphHeight = max(glyphHeight, glyph.drawSize.height - glyph.baselineOffset)
            }
        }
        // A linked image preview is drawn centered in the line, so it only needs
        // its own height and the text band centers with it.
        var previewHeight: CGFloat = 0
        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: charRange) { value, _, _ in
            if let preview = value as? MarkdownImagePreview {
                previewHeight = max(previewHeight, preview.bounds.height)
            }
        }
        let target = max(glyphHeight, previewHeight)
        guard target > 0 else { return false }

        var rect = lineFragmentRect.pointee
        let used = lineFragmentUsedRect.pointee
        let naturalHeight = rect.height
        guard target > naturalHeight else { return false }

        let extra = target - naturalHeight
        rect.size.height = target
        var grownUsed = used
        grownUsed.size.height = max(used.height, target)
        lineFragmentRect.pointee = rect
        lineFragmentUsedRect.pointee = grownUsed
        // Bottom-anchored glyphs move down with the line bottom by the full
        // growth, so the text baseline follows by the full extra; a centered
        // preview takes half so prose centers beside it.
        baselineOffset.pointee += glyphHeight >= previewHeight ? extra : extra / 2
        return true
    }
}
