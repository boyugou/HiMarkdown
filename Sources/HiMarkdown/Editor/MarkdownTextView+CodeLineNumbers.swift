import AppKit

extension MarkdownTextView {
    /// Draws code line numbers in the presentation gutter. The numbers are not
    /// part of `NSTextStorage`; they are derived from line-number attributes
    /// emitted by the renderer over code block body ranges.
    func drawCodeBlockLineNumbers(in dirtyRect: NSRect) {
        guard let textStorage,
              let layoutManager,
              let textContainer,
              textStorage.length > 0 else {
            return
        }

        // Bound to the viewport (plus margin) so a document with large numbered
        // code blocks doesn't pay a per-line `boundingRect` over every off-screen
        // code line on each repaint (perf invariant).
        let scanRect = dirtyRect.insetBy(dx: 0, dy: -Self.codeBlockScanMargin)
        guard let scanRange = visibleCharacterRange(for: scanRect) else { return }

        let origin = textContainerOrigin
        let nsSource = textStorage.string as NSString

        textStorage.enumerateAttribute(.hiMarkdownCodeLineNumbers, in: scanRange) { value, range, _ in
            guard let style = value as? MarkdownCodeLineNumberStyle else { return }
            let visibleRun = NSIntersectionRange(range, scanRange)
            guard visibleRun.length > 0 else { return }

            var location = visibleRun.location
            let upperBound = NSMaxRange(visibleRun)
            while location < upperBound {
                var lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
                lineRange = NSIntersectionRange(lineRange, visibleRun)
                guard lineRange.length > 0 else { break }

                guard let glyphRange = renderableGlyphRange(forCharacterRange: lineRange) else {
                    location = NSMaxRange(lineRange)
                    continue
                }

                var lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                lineRect.origin.x += origin.x
                lineRect.origin.y += origin.y
                // Align the number to the FIRST visual row of the (possibly
                // soft-wrapped) logical line, so a wrapped line shows one number
                // beside its first row rather than centered over all its rows.
                var firstRowRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
                firstRowRect.origin.x += origin.x
                firstRowRect.origin.y += origin.y
                if lineRect.intersects(dirtyRect.insetBy(dx: -style.gutterWidth, dy: -2)) {
                    let baselineY = firstRowRect.minY + layoutManager.location(forGlyphAt: glyphRange.location).y
                    drawCodeLineNumber(
                        style.lineNumber,
                        in: firstRowRect,
                        textOrigin: origin,
                        style: style,
                        codeBaselineY: baselineY
                    )
                }

                location = NSMaxRange(lineRange)
            }
        }
    }

    /// Draws whole-document line numbers in Source Code Mode. The numbers come
    /// from per-line `hiMarkdownSourceLineNumbers` attributes the source-mode
    /// renderer emits; each is right-aligned in the gutter the paragraph style
    /// reserves on the left of the text column, beside the first visual row of
    /// its (possibly soft-wrapped) logical line.
    func drawSourceCodeModeLineNumbers(in dirtyRect: NSRect) {
        guard let textStorage,
              let layoutManager,
              textStorage.length > 0,
              let scanRange = visibleCharacterRange(for: dirtyRect) else {
            return
        }
        let origin = textContainerOrigin

        // Each logical line carries one number over its whole range, so a run's
        // start is its line start; align the number to the first visual row.
        textStorage.enumerateAttribute(.hiMarkdownSourceLineNumbers, in: scanRange) { value, range, _ in
            guard let style = value as? MarkdownCodeLineNumberStyle,
                  let glyphRange = renderableGlyphRange(forCharacterRange: NSRange(location: range.location, length: 1)) else {
                return
            }
            var firstRowRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            firstRowRect.origin.x += origin.x
            firstRowRect.origin.y += origin.y
            guard firstRowRect.intersects(dirtyRect.insetBy(dx: -style.gutterWidth, dy: -2)) else { return }
            let baselineY = firstRowRect.minY + layoutManager.location(forGlyphAt: glyphRange.location).y
            drawCodeLineNumber(style.lineNumber, in: firstRowRect, textOrigin: origin, style: style, codePanelInset: 0, codeBaselineY: baselineY)
        }
    }

    func drawCodeLineNumber(
        _ number: Int,
        in lineRect: NSRect,
        textOrigin: NSPoint,
        style: MarkdownCodeLineNumberStyle,
        codePanelInset: CGFloat = 16,
        codeBaselineY: CGFloat? = nil
    ) {
        // Track the body size so the gutter number scales with zoom rather than
        // riding a fixed point size against larger code glyphs (11pt at body 17).
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17)
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, bodyFontSize - 6), weight: .regular)
        let string = "\(number)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: style.color
        ]
        let size = string.size(withAttributes: attributes)
        let x = textOrigin.x + codePanelInset + style.gutterWidth - size.width - 10
        // Baseline-align the number to its code line rather than centering its
        // (smaller-font) box in the line fragment: centering two different-sized
        // boxes leaves their baselines apart, so the 11pt number rode visibly
        // high above the larger code glyphs. `draw(at:)` takes the text's top in
        // this flipped view, so subtract the ascender to seat the baseline.
        let y = codeBaselineY.map { $0 - font.ascender } ?? (lineRect.midY - size.height / 2)
        string.draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
    }
}
