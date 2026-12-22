import PlatformKit

/// The height and baseline a display line needs so that inline math, emoji and
/// image previews taller than the text stay clear of the lines around it.
public struct MarkdownInlineContentLineMetrics: Equatable {
    public let height: CGFloat
    public let baseline: CGFloat

    /// Returns nil when the line already has room for its content.
    public init?(naturalHeight: CGFloat, naturalBaseline: CGFloat, text: NSAttributedString, range: NSRange) {
        // An inline image glyph sits on the text baseline. Its offset is the
        // depth below the baseline, stored as a negative number.
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        text.enumerateAttribute(.hiMarkdownInlineImageGlyph, in: range) { value, _, _ in
            guard let glyph = value as? MarkdownInlineImageGlyph else { return }
            ascent = max(ascent, glyph.drawSize.height + glyph.baselineOffset)
            descent = max(descent, -glyph.baselineOffset)
        }
        // A linked image preview is centered on the line.
        var previewHeight: CGFloat = 0
        text.enumerateAttribute(.hiMarkdownImagePreview, in: range) { value, _, _ in
            guard let preview = value as? MarkdownImagePreview else { return }
            previewHeight = max(previewHeight, preview.bounds.height)
        }

        var baseline = max(naturalBaseline, ascent)
        // The words keep their own room below the baseline when it moves down.
        var height = baseline + max(naturalHeight - naturalBaseline, descent)
        if previewHeight > naturalHeight {
            baseline = max(baseline, naturalBaseline + (previewHeight - naturalHeight) / 2)
            height = max(height, previewHeight)
        }
        guard height > naturalHeight || baseline > naturalBaseline else { return nil }
        self.height = height
        self.baseline = baseline
    }
}
