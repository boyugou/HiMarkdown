import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Shades the paragraph containing the caret with a subtle, theme-aware
    /// background tint so the writer can spot the current line at a glance.
    /// Code block lines skip this generic tint because their background is a
    /// custom full-width panel drawn by `MarkdownTextView`.
    func applyActiveLineHighlight(
        to attributed: NSMutableAttributedString,
        activeRanges: [NSRange],
        source: String
    ) {
        let nsSource = source as NSString
        let length = nsSource.length
        guard length > 0 else { return }

        let highlight = activeLineHighlightColor()

        for range in activeRanges {
            let location = max(0, min(range.location, length))
            let paragraphRange = nsSource.paragraphRange(for: NSRange(location: location, length: 0))

            guard isSingleParagraphActiveRange(range, inside: paragraphRange),
                  paragraphRange.length > 0,
                  !hasCodeBlockPanelAttribute(in: attributed, paragraphRange: paragraphRange) else {
                continue
            }

            attributed.addAttribute(.backgroundColor, value: highlight, range: paragraphRange)
        }
    }

    private func isSingleParagraphActiveRange(_ range: NSRange, inside paragraphRange: NSRange) -> Bool {
        let rangeEnd = range.location + range.length
        let paragraphEnd = paragraphRange.location + paragraphRange.length
        return range.location >= paragraphRange.location && rangeEnd <= paragraphEnd
    }

    private func activeLineHighlightColor() -> PlatformColor {
        if let prefersDark = settings.palette.theme.prefersDarkAppearance {
            return settings.palette.color(.text).withAlphaComponent(prefersDark ? 0.07 : 0.045)
        }
        return PlatformColor.dynamic { isDark in
            settings.palette.color(.text).withAlphaComponent(isDark ? 0.07 : 0.045)
        }
    }

    private func hasCodeBlockPanelAttribute(
        in attributed: NSAttributedString,
        paragraphRange: NSRange
    ) -> Bool {
        var foundCodeBlockPanel = false
        attributed.enumerateAttribute(.hiMarkdownCodeBlock, in: paragraphRange) { value, _, stop in
            if value is MarkdownCodeBlockBackground {
                foundCodeBlockPanel = true
                stop.pointee = true
            }
        }
        return foundCodeBlockPanel
    }
}
