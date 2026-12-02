import AppKit

extension MarkdownTextView {
    /// Draws code line numbers in the presentation gutter. The numbers are not
    /// part of `NSTextStorage`; they are derived from line-number attributes
    /// emitted by the renderer over code block body ranges.
    func drawCodeBlockLineNumbers(in dirtyRect: NSRect) {
        enumerateCodeBlockLineNumbers(in: dirtyRect) { style, row, baseline in
            drawCodeLineNumber(style.lineNumber, in: row, textOrigin: textContainerOrigin, style: style, codeBaselineY: baseline)
        }
    }

    func enumerateCodeBlockLineNumbers(
        in dirtyRect: NSRect,
        draw: (MarkdownCodeLineNumberStyle, NSRect, CGFloat) -> Void
    ) {
        guard let textStorage, let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let band = NSRect(x: origin.x, y: dirtyRect.minY, width: textContainer.size.width, height: dirtyRect.height)
        guard let scanRange = visibleCharacterRange(for: band) else { return }
        let source = textStorage.string as NSString
        textStorage.enumerateAttribute(.hiMarkdownCodeLineNumbers, in: scanRange) { value, range, _ in
            guard let style = value as? MarkdownCodeLineNumberStyle else { return }
            let visibleRun = NSIntersectionRange(range, scanRange)
            guard visibleRun.length > 0 else { return }
            // Each run is numbered per logical line. A repaint starting on a
            // wrapped continuation must not paint a second number beside it.
            let start = source.lineRange(for: NSRange(location: visibleRun.location, length: 0)).location
            guard start >= scanRange.location,
                  let glyph = renderableGlyphRange(forCharacterRange: NSRange(location: start, length: 1))?.location else { return }
            let row = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
            if row.intersects(band) {
                draw(style, row, row.minY + layoutManager.location(forGlyphAt: glyph).y)
            }
        }
    }

    func drawSourceCodeModeLineNumbers(in dirtyRect: NSRect) {
        guard let container = markdownContainer, container.sourceCodeMode else { return }
        let gutter = container.renderer.sourceLineNumberGutterWidth(lineCount: container.sourceTextStorage.sourceLineStarts.count)
        let style = MarkdownCodeLineNumberStyle(color: container.renderer.codeLineNumberColor(), gutterWidth: gutter, lineNumber: 1)
        enumerateSourceLineNumbers(in: dirtyRect) { number, rect, baseline in
            drawCodeLineNumber(number, in: rect, textOrigin: textContainerOrigin, style: style, codePanelInset: 0, codeBaselineY: baseline)
        }
    }

    /// Number the first visual row of each live logical line, including
    /// TextKit's glyphless extra line fragment immediately after Return.
    func enumerateSourceLineNumbers(in dirtyRect: NSRect, draw: (Int, NSRect, CGFloat) -> Void) {
        guard let container = markdownContainer, container.sourceCodeMode,
              let layoutManager, let textContainer else { return }
        let storage = container.sourceTextStorage
        let starts = storage.sourceLineStarts
        let origin = textContainerOrigin
        let band = NSRect(x: origin.x, y: dirtyRect.minY, width: textContainer.size.width, height: dirtyRect.height)
        if let visible = visibleCharacterRange(for: band) {
            var index = MarkdownTextStorage.sourceLineIndex(at: visible.location, in: starts)
            while index < starts.count, starts[index] < NSMaxRange(visible) {
                let location = starts[index]
                if location >= visible.location,
                   let glyph = renderableGlyphRange(forCharacterRange: NSRange(location: location, length: 1))?.location {
                    let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
                    if rect.intersects(band) { draw(index + 1, rect, rect.minY + layoutManager.location(forGlyphAt: glyph).y) }
                }
                index += 1
            }
        }

        guard starts.last == storage.length, layoutManager.extraLineFragmentTextContainer === textContainer else { return }
        let rect = layoutManager.extraLineFragmentRect.offsetBy(dx: origin.x, dy: origin.y)
        guard rect.intersects(band) else { return }
        let font = container.renderer.codeFont(ofSize: CGFloat(container.renderSettings.bodyFontSize))
        let baseline = rect.maxY - layoutManager.defaultLineHeight(for: font) + layoutManager.defaultBaselineOffset(for: font)
        draw(starts.count, rect, baseline)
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
