import AppKit
import MarkdownRender

/// The text view's single `NSLayoutManagerDelegate`, hosting the layout-time
/// hooks that can't be expressed through attributes alone:
///
/// 1. **Spell-check exclusion.** The continuous (as-you-type) checker applies
///    misspelling marks as temporary attributes on the layout manager, which the
///    `textView(_:didCheckTextIn:…)` result filter does not reliably intercept.
///    `shouldUseTemporaryAttributes` is the layout-time hook consulted before
///    drawing those marks, so dropping the spelling state here removes the red
///    underline from code spans, fenced/indented code blocks, math blocks, and
///    inline math — wherever the content is non-prose — regardless of how the
///    mark was applied.
///
/// 2. **Inline-image line height.** A large image used inline (mid-line, not the
///    sole content of its line) is taller than the prose line, and the body
///    paragraph's `maximumLineHeight` rhythm caps the line, so the image
///    overflowed onto the line below. `shouldSetLineFragmentRect` grows only the
///    affected display line to fit the image (text is re-centered in the taller
///    line), the way an inline element grows a line in a browser. A block image
///    already reserves its line height via a paragraph style, so the line is
///    already tall enough and this hook leaves it unchanged.
final class MarkdownSpellCheckLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    /// Code/math source ranges for the current document. Written by the container
    /// on render commit and read here at layout-draw time — both on the main
    /// thread, so the unchecked annotation is safe.
    nonisolated(unsafe) var exclusionIndex: MarkdownCodeRangeIndex?

    private func insertionMetrics(in container: NSTextContainer, afterGeneratedBlock: Bool, length: Int)
        -> (height: CGFloat, baseline: CGFloat, gap: CGFloat)? {
        guard Thread.isMainThread, let view = container.textView as? MarkdownTextView else { return nil }
        return MainActor.assumeIsolated {
            guard let layout = view.layoutManager, let editor = view.markdownContainer,
                  !afterGeneratedBlock || editor.navigatedBlockEdge == length else { return nil }
            let renderer = editor.renderer
            guard let font = renderer.bodyTypingAttributes[.font] as? NSFont else { return nil }
            let gap = afterGeneratedBlock
                ? renderer.gapAfterGeneratedBlock(in: editor.sourceTextStorage, endingAt: length)
                : renderer.gapAfterPanel
            return (
                layout.defaultLineHeight(for: font) * CGFloat(renderer.settings.lineHeightMultiple),
                layout.defaultBaselineOffset(for: font),
                gap
            )
        }
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUseTemporaryAttributes attrs: [NSAttributedString.Key: Any] = [:],
        forDrawingToScreen toScreen: Bool,
        atCharacterIndex charIndex: Int,
        effectiveRange effectiveCharRange: NSRangePointer?
    ) -> [NSAttributedString.Key: Any]? {
        guard toScreen, attrs[.spellingState] != nil else { return attrs }
        guard exclusionIndex?.contains(location: charIndex) == true else { return attrs }
        var stripped = attrs
        stripped.removeValue(forKey: .spellingState)
        return stripped.isEmpty ? nil : stripped
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard let textStorage = layoutManager.textStorage else { return false }
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard charRange.length > 0, NSMaxRange(charRange) <= textStorage.length else { return false }

        // Keep the full line fragment for the drawn block and hit testing.
        // AppKit uses the *used* rect for its native insertion indicator and
        // input-method geometry, including at the end of a concealed directive.
        let naturalUsed = lineFragmentUsedRect.pointee
        if NSMaxRange(charRange) == textStorage.length {
            let last = textStorage.length - 1
            let generated = textStorage.attribute(.hiMarkdownGeneratedBlockLine, at: last, effectiveRange: nil) != nil
            let closing = naturalUsed.height < 1
                && textStorage.attribute(
                    .hiMarkdownCodeFenceEdge,
                    at: last,
                    effectiveRange: nil
                ) as? MarkdownCodeFenceEdge == .closing
            let collapsedGrid = naturalUsed.height < 1
                && textStorage.attribute(.hiMarkdownRenderedTable, at: last, effectiveRange: nil) != nil
            if generated || closing || collapsedGrid, let (height, baseline, gap) = insertionMetrics(
                in: textContainer, afterGeneratedBlock: generated || closing, length: textStorage.length
            ) {
                // A table ends in a collapsed row. A rule or contents list
                // uses the same fragment for the drawing and the caret.
                let line = lineFragmentRect.pointee
                let padding = closing
                    ? (textStorage.attribute(
                        .paragraphStyle, at: last, effectiveRange: nil
                    ) as? NSParagraphStyle)?.paragraphSpacing ?? 0
                    : 0
                let offset = (generated ? line.height : 0) + gap + padding
                lineFragmentUsedRect.pointee = NSRect(x: line.minX, y: line.minY + offset, width: 0, height: height)
                lineFragmentRect.pointee.size.height = offset + height
                baselineOffset.pointee = offset + baseline
                return true
            }
        }
        if naturalUsed.height > 30 || textStorage.attribute(
            .hiMarkdownFrozenBlockMarkup,
            at: charRange.location,
            effectiveRange: nil
        ) != nil {
            var carrierFont: NSFont?
            var imageWidth: CGFloat?
            textStorage.enumerateAttributes(in: charRange) { attributes, range, stop in
                if let image = attributes[.hiMarkdownImagePreview] as? MarkdownImagePreview,
                   attributes[.hiMarkdownFrozenBlockMarkup] != nil {
                    let leading = NSRange(location: charRange.location, length: range.location - charRange.location)
                    let leadingWidth = leading.length == 0
                        ? 0
                        : textStorage.attributedSubstring(from: leading).size().width
                    imageWidth = leadingWidth + image.bounds.maxX
                }
                if imageWidth != nil || attributes[.hiMarkdownTableOfContents] != nil ||
                    attributes[.hiMarkdownBlockImageGlyph] != nil {
                    carrierFont = attributes[.font] as? NSFont
                    stop.pointee = true
                }
            }
            if let font = carrierFont {
                var used = naturalUsed
                let height = layoutManager.defaultLineHeight(for: font)
                if height < used.height {
                    // Preserve the terminal paragraph's bottom edge so it stays
                    // reachable when scrolling to the document end.
                    if NSMaxRange(charRange) == textStorage.length { used.origin.y = used.maxY - height }
                    used.size.height = height
                    baselineOffset.pointee = used.minY - lineFragmentRect.pointee.minY + layoutManager
                        .defaultBaselineOffset(for: font)
                }
                // Concealed alt text and long data URLs can advance past the
                // painted edge. Keep the insertion point next to the preview.
                if let imageWidth { used.size.width = min(used.width, imageWidth) }
                if used != naturalUsed {
                    lineFragmentUsedRect.pointee = used
                    return true
                }
            }
        }

        // Block images already reserve their line height, so this only affects a
        // line of prose with tall inline content.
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
