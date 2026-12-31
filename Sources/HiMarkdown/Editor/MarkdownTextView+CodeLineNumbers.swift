import AppKit

extension MarkdownTextView {
    func invalidateSourceLineNumbers() {
        guard markdownContainer?.sourceCodeMode == true else { return }
        let viewport = visibleRect
        let gutter = NSRect(
            x: bounds.minX,
            y: viewport.minY,
            width: textContainerOrigin.x - bounds.minX,
            height: viewport.height
        )
        setNeedsDisplay(gutter, avoidAdditionalLayout: true)
    }

    /// Draws code line numbers in the presentation gutter. The numbers are not
    /// part of `NSTextStorage`; they are derived from line-number attributes
    /// emitted by the renderer over code block body ranges.
    func drawCodeBlockLineNumbers(in dirtyRect: NSRect) {
        enumerateCodeBlockLineNumbers(in: dirtyRect) { style, row, baseline in
            // `row` starts at the edge of the panel.
            let rightEdge = row.minX + pageMetrics.codeInset + style.gutterWidth - Self.lineNumberTextGap
            drawCodeLineNumber(style.lineNumber, rightEdge: rightEdge, color: style.color, baseline: baseline)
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
                  let glyph = renderableGlyphRange(forCharacterRange: NSRange(location: start, length: 1))?.location
            else { return }
            let panel = textStorage.attribute(.hiMarkdownCodeBlock, at: start, effectiveRange: nil)
            let inset = (panel as? MarkdownCodeBlockBackground)?.leadingInset ?? 0
            var row = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                .offsetBy(dx: origin.x, dy: origin.y)
            row.origin.x += inset
            row.size.width -= inset
            guard row.intersects(band) else { return }
            if let storage = textStorage as? MarkdownTextStorage, storage.isSourceLineBreak(at: start),
               let font = storage.attribute(.font, at: start, effectiveRange: nil) as? NSFont {
                draw(style, row, layoutManager.emptyCodeBaseline(in: row, font: font))
            } else {
                draw(style, row, row.minY + layoutManager.location(forGlyphAt: glyph).y)
            }
        }
    }

    func drawSourceCodeModeLineNumbers(in dirtyRect: NSRect) {
        guard let container = markdownContainer, container.sourceCodeMode else { return }
        let rightEdge = textContainerOrigin.x - Self.lineNumberTextGap
        let availableWidth = max(1, rightEdge - bounds.minX - 6)
        let color = container.renderer.codeLineNumberColor()
        enumerateSourceLineNumbers(in: dirtyRect) { number, _, baseline in
            drawCodeLineNumber(
                number,
                rightEdge: rightEdge,
                color: color,
                baseline: baseline,
                availableWidth: availableWidth
            )
        }
    }

    private static let lineNumberTextGap: CGFloat = 10

    /// Number the first visual row of each live logical line, including
    /// TextKit's glyphless extra line fragment immediately after Return.
    func enumerateSourceLineNumbers(in dirtyRect: NSRect, draw: (Int, NSRect, CGFloat) -> Void) {
        guard let container = markdownContainer, container.sourceCodeMode,
              let layoutManager, let textContainer else { return }
        let storage = container.sourceTextStorage
        let starts = storage.sourceLineStarts
        let origin = textContainerOrigin
        let band = NSRect(x: origin.x, y: dirtyRect.minY, width: textContainer.size.width, height: dirtyRect.height)
        let font = container.renderer.codeFont(ofSize: CGFloat(container.renderSettings.bodyFontSize))
        if let visible = visibleCharacterRange(for: band) {
            var index = MarkdownTextStorage.sourceLineIndex(at: visible.location, in: starts)
            while index < starts.count, starts[index] < NSMaxRange(visible) {
                let location = starts[index]
                if location >= visible.location,
                   let glyph = renderableGlyphRange(forCharacterRange: NSRange(location: location, length: 1))?
                       .location {
                    let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).offsetBy(
                        dx: origin.x,
                        dy: origin.y
                    )
                    if rect.intersects(band) {
                        let baseline = storage.isSourceLineBreak(at: location)
                            ? layoutManager.emptyCodeBaseline(in: rect, font: font)
                            : rect.minY + layoutManager.location(forGlyphAt: glyph).y
                        draw(index + 1, rect, baseline)
                    }
                }
                index += 1
            }
        }

        guard starts.last == storage.length,
              layoutManager.extraLineFragmentTextContainer === textContainer else { return }
        let rect = layoutManager.extraLineFragmentRect.offsetBy(dx: origin.x, dy: origin.y)
        guard rect.intersects(band) else { return }
        draw(starts.count, rect, layoutManager.emptyCodeBaseline(in: rect, font: font))
    }

    private func drawCodeLineNumber(
        _ number: Int,
        rightEdge: CGFloat,
        color: NSColor,
        baseline: CGFloat,
        availableWidth: CGFloat = .infinity
    ) {
        // Track the body size so the gutter number scales with zoom rather than
        // riding a fixed point size against larger code glyphs (11pt at body 17).
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17)
        var font = NSFont.monospacedDigitSystemFont(ofSize: max(9, bodyFontSize - 6), weight: .regular)
        let string = "\(number)" as NSString
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        var size = string.size(withAttributes: attributes)
        if size.width > availableWidth {
            font = NSFont.monospacedDigitSystemFont(
                ofSize: font.pointSize * availableWidth / size.width,
                weight: .regular
            )
            attributes[.font] = font
            size = string.size(withAttributes: attributes)
        }
        let x = rightEdge - size.width
        // Baseline-align the number to its code line rather than centering its
        // (smaller-font) box in the line fragment: centering two different-sized
        // boxes leaves their baselines apart, so the 11pt number rode visibly
        // high above the larger code glyphs. `draw(at:)` takes the text's top in
        // this flipped view, so subtract the ascender to seat the baseline.
        let y = baseline - font.ascender
        string.draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
    }
}

private extension NSLayoutManager {
    /// TextKit puts the newline glyph at the bottom of its fragment. Align
    /// empty rows with the first character the user will type there.
    func emptyCodeBaseline(in row: NSRect, font: NSFont) -> CGFloat {
        let descent = defaultLineHeight(for: font) - defaultBaselineOffset(for: font)
        return row.maxY - descent
    }
}
