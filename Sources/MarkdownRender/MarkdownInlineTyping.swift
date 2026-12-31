import MarkdownCore
import PlatformKit

#if canImport(AppKit)
extension NSAttributedString.Key {
    static let proseAfterInline = Self("HiMarkdownProseAfterInline")
}

extension MarkdownAttributeRenderer {
    /// At the end of a revealed pair the caret is outside the formatting,
    /// even though AppKit sees a dim delimiter or a monospace backtick on
    /// its left. The enclosing style is still available before this pass.
    func rememberEnclosingStyle(
        of span: MarkdownSpan, in text: NSMutableAttributedString, policy: MarkupVisibilityPolicy
    ) {
        guard span.closingMarkupRange.length > 0, policy.activeRanges.count == 1,
              let caret = policy.activeRanges.first, caret.length == 0,
              caret.location >= span.sourceRange.location else { return }
        let end = NSMaxRange(span.closingMarkupRange)
        guard caret.location <= end, end > 0, end <= text.length, end == NSMaxRange(span.sourceRange) else { return }
        let enclosing = text.attributes(at: end - 1, effectiveRange: nil)
        // The nested emphasis and link passes also revisit primary spans.
        guard enclosing[.proseAfterInline] == nil, let font = enclosing[.font] as? PlatformFont,
              font.pointSize > 1 else { return }
        var style: [NSAttributedString.Key: Any] = [.font: font]
        style[.foregroundColor] = enclosing[.foregroundColor]
        style[.baselineOffset] = enclosing[.baselineOffset]
        text.addAttribute(.proseAfterInline, value: style, range: NSRange(location: end - 1, length: 1))
    }

    public static func proseAfterInline(
        at position: Int, in text: NSAttributedString
    ) -> [NSAttributedString.Key: Any]? {
        guard position > 0, position <= text.length,
              var style = text.attribute(.proseAfterInline, at: position - 1, effectiveRange: nil)
              as? [NSAttributedString.Key: Any] else { return nil }
        // The page pass may have adjusted the gap or indentation since then.
        style[.paragraphStyle] = text.attribute(.paragraphStyle, at: position - 1, effectiveRange: nil)
        return style
    }
}
#endif
